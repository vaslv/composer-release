<?php

declare(strict_types=1);

namespace Vaslv\Release\Tests;

use Composer\Console\Application;
use Composer\Plugin\Capability\CommandProvider as CommandProviderCapability;
use PHPUnit\Framework\TestCase;
use Symfony\Component\Console\Input\ArrayInput;
use Symfony\Component\Console\Tester\CommandTester;
use Vaslv\Release\CommandProvider;
use Vaslv\Release\Plugin;
use Vaslv\Release\ReleaseCommand;

final class PluginSmokeTest extends TestCase
{
    public function testComposerJsonPointsAtRealPluginClass(): void
    {
        $json = json_decode((string) file_get_contents(dirname(__DIR__) . '/composer.json'), true);

        self::assertIsArray($json);
        self::assertArrayHasKey('extra', $json);
        $extra = $json['extra'];
        self::assertIsArray($extra);
        self::assertArrayHasKey('class', $extra);
        self::assertSame(Plugin::class, $extra['class']);
        self::assertTrue(class_exists(Plugin::class));
    }

    public function testCapabilitiesWireCommandProvider(): void
    {
        $capabilities = (new Plugin())->getCapabilities();

        self::assertSame(CommandProvider::class, $capabilities[CommandProviderCapability::class]);
    }

    public function testReleaseCommandIsRegistered(): void
    {
        $commands = (new CommandProvider())->getCommands();

        self::assertCount(1, $commands);
        self::assertInstanceOf(ReleaseCommand::class, $commands[0]);
        self::assertSame('release', $commands[0]->getName());
    }

    public function testOptionsAreForwardedToTheScript(): void
    {
        $command = new ReleaseCommand();
        $input = new ArrayInput([
            '--bump' => 'minor',
            '--push' => true,
            '--yes' => true,
            '--allow-container-push' => true,
        ], $command->getDefinition());

        self::assertSame(
            ['--bump=minor', '--push', '--yes', '--allow-container-push'],
            ReleaseCommand::scriptArguments($input),
        );
    }

    public function testSetVersionNoPushAndNonInteractiveAreForwarded(): void
    {
        $command = new ReleaseCommand();
        $input = new ArrayInput(['--set-version' => '1.2.3', '--no-push' => true], $command->getDefinition());
        $input->setInteractive(false);

        self::assertSame(
            ['--set-version=1.2.3', '--no-push', '--no-interaction'],
            ReleaseCommand::scriptArguments($input),
        );
    }

    public function testNoOptionsForwardNothing(): void
    {
        $command = new ReleaseCommand();
        $input = new ArrayInput([], $command->getDefinition());

        self::assertSame([], ReleaseCommand::scriptArguments($input));
    }

    public function testExecuteRunsTheScriptWithTheForwardedOptions(): void
    {
        // An invalid --bump is rejected by the script before it touches git, so
        // exit code 2 proves the option travelled through passthru() intact.
        $command = new ReleaseCommand();
        $command->setApplication(new Application());
        $tester = new CommandTester($command);

        self::assertSame(2, $tester->execute(['--bump' => 'huge; touch pwned'], ['interactive' => false]));
        self::assertFileDoesNotExist(getcwd() . '/pwned');
    }

    public function testReleaseScriptShippedAndExecutable(): void
    {
        $script = dirname(__DIR__) . '/bin/release';

        self::assertFileExists($script);
        self::assertTrue(is_executable($script));
    }
}
